import Foundation
import Combine

// MARK: - 启动计划

struct LaunchPlan {
    let versionID: String
    let mainClass: String
    let classpath: [URL]
    let jvmArguments: [String]
    let gameArguments: [String]
    let nativesDirectory: URL
    let assetsRoot: URL
    let assetIndexID: String
    let gameDirectory: URL
    let memoryMB: Int
}

enum ArgumentBuilder {
    static func plan(
        instance: GameInstance,
        resolved: ResolvedVersion,
        account: PlayerAccount,
        paths: RuntimePaths,
        memoryMB: Int,
        resolution: (Int, Int)
    ) -> LaunchPlan {
        let versionDir = paths.versionDirectory(resolved.versionID)
        let nativesDir = versionDir.appendingPathComponent("natives", isDirectory: true)
        let gameDir = paths.instanceDirectory(instance)
        let classpath = classpathEntries(resolved: resolved, paths: paths, versionDir: versionDir)
        let classpathString = classpath.map { $0.path }.joined(separator: ":")

        let context: [String: String] = [
            "auth_player_name": account.username,
            "version_name": instance.versionID,
            "game_directory": gameDir.path,
            "assets_root": paths.assets.path,
            "game_assets": paths.assets.path,
            "assets_index_name": resolved.assetIndexID,
            "auth_uuid": account.uuid.replacingOccurrences(of: "-", with: ""),
            "auth_access_token": "0",
            "auth_session": "0",
            "user_type": "legacy",
            "version_type": "release",
            "natives_directory": nativesDir.path,
            "launcher_name": "PocketCraft",
            "launcher_version": "1.0.0",
            "classpath": classpathString,
            "classpath_separator": ":",
            "library_directory": paths.libraries.path,
            "resolution_width": String(resolution.0),
            "resolution_height": String(resolution.1),
            "user_properties": "{}",
            "clientid": "",
            "xuid": ""
        ]

        // 游戏参数
        var gameArguments: [String]
        if let legacy = resolved.legacyArguments, !legacy.isEmpty {
            gameArguments = legacy.split(separator: " ").map { substitute(String($0), context) }
        } else {
            gameArguments = resolved.gameArguments
                .filter { VersionResolver.allowed($0.rules) }
                .flatMap { $0.values }
                .map { substitute($0, context) }
        }
        gameArguments.append(contentsOf: [
            "--width", String(resolution.0),
            "--height", String(resolution.1)
        ])

        // JVM 参数
        var jvmArguments: [String] = [
            "-Xmx\(memoryMB)M",
            "-Xms\(max(512, memoryMB / 2))M",
            "-Djava.library.path=\(nativesDir.path)",
            "-Dorg.lwjgl.librarypath=\(nativesDir.path)",
            "-Djna.tmpdir=\(gameDir.path)",
            "-Dminecraft.launcher.brand=PocketCraft",
            "-Dminecraft.launcher.version=1.0.0"
        ]
        let declared = resolved.jvmArguments
            .filter { VersionResolver.allowed($0.rules) }
            .flatMap { $0.values }
            .map { substitute($0, context) }
        for argument in declared {
            if argument.hasPrefix("-Xmx") || argument.hasPrefix("-Xms") { continue }
            if argument.contains("java.library.path") { continue }
            jvmArguments.append(argument)
        }
        if !jvmArguments.contains("-cp") && !jvmArguments.contains("-classpath") {
            jvmArguments.append("-cp")
            jvmArguments.append(classpathString)
        }

        return LaunchPlan(
            versionID: resolved.versionID,
            mainClass: resolved.mainClass,
            classpath: classpath,
            jvmArguments: jvmArguments,
            gameArguments: gameArguments,
            nativesDirectory: nativesDir,
            assetsRoot: paths.assets,
            assetIndexID: resolved.assetIndexID,
            gameDirectory: gameDir,
            memoryMB: memoryMB
        )
    }

    static func classpathEntries(resolved: ResolvedVersion, paths: RuntimePaths, versionDir: URL) -> [URL] {
        var entries: [URL] = []
        for library in resolved.libraries where VersionResolver.allowed(library.rules) {
            guard let artifact = library.downloads?.artifact else { continue }
            let relative = artifact.path ?? MavenPath.path(for: library.name)
            entries.append(paths.libraries.appendingPathComponent(relative))
        }
        entries.append(versionDir.appendingPathComponent("\(resolved.versionID).jar"))
        return entries
    }

    static func substitute(_ raw: String, _ context: [String: String]) -> String {
        var result = raw
        for (key, value) in context {
            result = result.replacingOccurrences(of: "${\(key)}", with: value)
        }
        return result
    }
}

// MARK: - 运行时

struct RuntimeBundle: Identifiable, Hashable {
    let id: String
    let name: String
    let root: URL

    var libraryPath: URL { root.appendingPathComponent("lib/server/libjvm.dylib") }
    var isUsable: Bool { FileManager.default.fileExists(atPath: libraryPath.path) }
}

enum RuntimeCatalog {
    static func scan(_ root: URL) -> [RuntimeBundle] {
        let manager = FileManager.default
        try? manager.createDirectory(at: root, withIntermediateDirectories: true, attributes: nil)
        guard let entries = try? manager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return entries
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map { RuntimeBundle(id: $0.lastPathComponent, name: $0.lastPathComponent, root: $0) }
            .sorted { $0.name < $1.name }
    }
}

protocol GameRuntime {
    func launch(plan: LaunchPlan, log: @escaping (String) -> Void) throws
}

/// 没有放置运行时包时使用，给出明确的失败原因而不是静默无事发生。
final class UnavailableRuntime: GameRuntime {
    func launch(plan: LaunchPlan, log: @escaping (String) -> Void) throws {
        log("[PocketCraft] 版本 \(plan.versionID)，主类 \(plan.mainClass)")
        log("[PocketCraft] classpath \(plan.classpath.count) 项，JVM 参数 \(plan.jvmArguments.count) 条，游戏参数 \(plan.gameArguments.count) 条")
        throw LauncherError.runtime("没有可用的 Java 运行时。请到「运行时」页按说明放入一份 iOS 版 libjvm 运行时包，PocketCraft 会自动加载它。")
    }
}

/// 实验性 JNI 引导层：加载运行时包里的 libjvm.dylib 并创建 Java 虚拟机。
/// 图形表面绑定（EGL/Metal）属于下一阶段，当前只到 VM 创建这一步。
final class JNIRuntime: GameRuntime {
    private struct VMOption {
        var optionString: UnsafeMutablePointer<CChar>?
        var extraInfo: UnsafeMutableRawPointer?
    }

    private struct VMInitArgs {
        var version: Int32
        var optionCount: Int32
        var options: UnsafeMutablePointer<VMOption>?
        var ignoreUnrecognized: UInt8
    }

    private let bundle: RuntimeBundle
    private var libraryHandle: UnsafeMutableRawPointer?
    private var virtualMachine: UnsafeMutableRawPointer?

    init(bundle: RuntimeBundle) {
        self.bundle = bundle
    }

    func launch(plan: LaunchPlan, log: @escaping (String) -> Void) throws {
        guard bundle.isUsable else {
            throw LauncherError.runtime("\(bundle.name) 里没有 lib/server/libjvm.dylib")
        }
        guard let handle = dlopen(bundle.libraryPath.path, RTLD_NOW | RTLD_GLOBAL) else {
            throw LauncherError.runtime("加载 libjvm 失败：\(String(cString: dlerror()))")
        }
        libraryHandle = handle

        guard let symbol = dlsym(handle, "JNI_CreateJavaVM") else {
            throw LauncherError.runtime("libjvm 中找不到 JNI_CreateJavaVM")
        }
        log("[PocketCraft] libjvm 已加载：\(bundle.name)")

        typealias CreateJavaVMFunction = @convention(c) (
            UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
            UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
            UnsafeMutableRawPointer?
        ) -> Int32

        let createJavaVM = unsafeBitCast(symbol, to: CreateJavaVMFunction.self)
        let rawOptions = plan.jvmArguments.map { strdup($0) }
        defer { rawOptions.forEach { if let pointer = $0 { free(pointer) } } }

        var options = rawOptions.map { VMOption(optionString: $0, extraInfo: nil) }
        var arguments = VMInitArgs(version: 0x00010008, optionCount: Int32(options.count), options: nil, ignoreUnrecognized: 1)
        var result: Int32 = -1

        options.withUnsafeMutableBufferPointer { buffer in
            arguments.options = buffer.baseAddress
            withUnsafeMutablePointer(to: &virtualMachine) { machinePointer in
                var environment: UnsafeMutableRawPointer?
                withUnsafeMutablePointer(to: &environment) { environmentPointer in
                    withUnsafeMutablePointer(to: &arguments) { argumentsPointer in
                        result = createJavaVM(machinePointer, environmentPointer, UnsafeMutableRawPointer(argumentsPointer))
                    }
                }
            }
        }

        guard result == 0 else {
            throw LauncherError.runtime("JNI_CreateJavaVM 返回 \(result)")
        }
        log("[PocketCraft] Java 虚拟机已启动，内存 \(plan.memoryMB) MB")
        log("[PocketCraft] 图形层（EGL/Metal 表面绑定）还没接入，游戏画面不会出现")
    }
}

// MARK: - 日志

struct LogLine: Identifiable, Equatable {
    let id = UUID()
    let time = Date()
    let text: String
}

final class LogBus: ObservableObject {
    @Published private(set) var lines: [LogLine] = []
    private let limit = 1200

    func append(_ text: String) {
        let line = LogLine(text: text)
        if Thread.isMainThread {
            push(line)
        } else {
            DispatchQueue.main.async { self.push(line) }
        }
    }

    func clear() {
        if Thread.isMainThread {
            lines.removeAll()
        } else {
            DispatchQueue.main.async { self.lines.removeAll() }
        }
    }

    private func push(_ line: LogLine) {
        lines.append(line)
        if lines.count > limit {
            lines.removeFirst(lines.count - limit)
        }
    }
}
