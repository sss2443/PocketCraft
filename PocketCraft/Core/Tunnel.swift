import Foundation

// MARK: - 联机配置

struct TunnelSettings: Codable, Equatable {
    var networkName: String = "pocketcraft"
    var secret: String = ""
    var peer: String = ""
    var virtualIPv4: String = "10.144.0.1"
    var useExitNode: Bool = false
}

enum TunnelState: Equatable {
    case stopped
    case starting
    case running(String)
    case failed(String)

    var label: String {
        switch self {
        case .stopped: return "未启动"
        case .starting: return "启动中"
        case .running: return "已连接"
        case .failed: return "失败"
        }
    }

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    var isBusy: Bool {
        if case .starting = self { return true }
        return false
    }
}

// MARK: - 核心 ABI

/// PocketCraft 只认一套自己的 C ABI，不猜第三方符号名：
///   int32_t pocketcraft_tunnel_start(const char *json_config);
///   void    pocketcraft_tunnel_stop(void);
///   const char *pocketcraft_tunnel_version(void);
/// 把 easytier 的 core 用这层包一下，编译成 aarch64-apple-ios 的 dylib 放进来就能用。
enum TunnelABI {
    static let startSymbol = "pocketcraft_tunnel_start"
    static let stopSymbol = "pocketcraft_tunnel_stop"
    static let versionSymbol = "pocketcraft_tunnel_version"

    static func coreURL(_ paths: RuntimePaths) -> URL {
        paths.runtimes.appendingPathComponent("easytier/libeasytier.dylib")
    }

    static func installed(_ paths: RuntimePaths) -> Bool {
        FileManager.default.fileExists(atPath: coreURL(paths).path)
    }
}

protocol TunnelEngine {
    func start(settings: TunnelSettings, log: @escaping (String) -> Void) throws
    func stop()
}

// MARK: - dylib 引擎

final class DylibTunnelEngine: TunnelEngine {
    private struct Payload: Codable {
        let network_name: String
        let network_secret: String
        let peer: String
        let ipv4: String
        let exit_node: Bool
    }

    private let paths: RuntimePaths
    private var handle: UnsafeMutableRawPointer?
    private var stopFunction: (@convention(c) () -> Void)?

    init(paths: RuntimePaths) {
        self.paths = paths
    }

    func start(settings: TunnelSettings, log: @escaping (String) -> Void) throws {
        let core = TunnelABI.coreURL(paths)
        guard FileManager.default.fileExists(atPath: core.path) else {
            throw LauncherError.runtime("缺少 EasyTier 核心：\(core.path)")
        }
        guard let handle = dlopen(core.path, RTLD_NOW | RTLD_LOCAL) else {
            throw LauncherError.runtime("加载 libeasytier 失败：\(String(cString: dlerror()))")
        }
        self.handle = handle

        if let versionSymbol = dlsym(handle, TunnelABI.versionSymbol) {
            typealias VersionFunction = @convention(c) () -> UnsafePointer<CChar>?
            let version = unsafeBitCast(versionSymbol, to: VersionFunction.self)
            if let pointer = version() {
                log("[EasyTier] 核心版本 \(String(cString: pointer))")
            }
        }

        guard let startSymbol = dlsym(handle, TunnelABI.startSymbol) else {
            throw LauncherError.runtime("核心没有导出 \(TunnelABI.startSymbol)，需要按 PocketCraft ABI 包一层")
        }
        typealias StartFunction = @convention(c) (UnsafePointer<CChar>?) -> Int32
        let startFunction = unsafeBitCast(startSymbol, to: StartFunction.self)

        if let stopSymbol = dlsym(handle, TunnelABI.stopSymbol) {
            typealias StopFunction = @convention(c) () -> Void
            stopFunction = unsafeBitCast(stopSymbol, to: StopFunction.self)
        }

        let payload = Payload(
            network_name: settings.networkName,
            network_secret: settings.secret,
            peer: settings.peer,
            ipv4: settings.virtualIPv4,
            exit_node: settings.useExitNode
        )
        let json = (try? JSONEncoder().encode(payload)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        log("[EasyTier] 网络 \(settings.networkName)，虚拟 IP \(settings.virtualIPv4)")

        let result = json.withCString { startFunction($0) }
        guard result == 0 else {
            throw LauncherError.runtime("easytier 启动返回 \(result)")
        }
    }

    func stop() {
        stopFunction?()
        if let handle = handle {
            dlclose(handle)
        }
        handle = nil
        stopFunction = nil
    }
}

// MARK: - 联机管理器

final class TunnelManager: ObservableObject {
    @Published var settings = TunnelSettings()
    @Published private(set) var state: TunnelState = .stopped
    @Published private(set) var log: [String] = []
    @Published var alert: String?

    private var engine: TunnelEngine?
    private var paths: RuntimePaths?
    private var storage: URL?

    func configure(paths: RuntimePaths) {
        guard self.paths == nil else { return }
        self.paths = paths
        let file = paths.root.appendingPathComponent("tunnel.json")
        storage = file
        if let data = try? Data(contentsOf: file),
           let decoded = try? JSONDecoder().decode(TunnelSettings.self, from: data) {
            settings = decoded
        }
    }

    func save() {
        guard let storage = storage, let data = try? JSONEncoder().encode(settings) else { return }
        try? data.write(to: storage, options: .atomic)
    }

    var coreInstalled: Bool {
        guard let paths = paths else { return false }
        return TunnelABI.installed(paths)
    }

    var corePath: String {
        guard let paths = paths else { return "-" }
        return TunnelABI.coreURL(paths).path
    }

    var joinAddress: String {
        "\(settings.virtualIPv4):25565"
    }

    func start() {
        guard let paths = paths, !state.isRunning, !state.isBusy else { return }
        guard !settings.networkName.trimmingCharacters(in: .whitespaces).isEmpty else {
            alert = "先填网络名"
            return
        }
        guard TunnelABI.installed(paths) else {
            append("[EasyTier] 找不到 \(corePath)")
            state = .failed("没有 EasyTier 核心 dylib，点下面的说明看怎么编译")
            return
        }

        state = .starting
        append("[EasyTier] 启动中…")
        let engine = DylibTunnelEngine(paths: paths)
        do {
            try engine.start(settings: settings) { line in
                self.append(line)
            }
            self.engine = engine
            state = .running(settings.virtualIPv4)
            append("[EasyTier] 已连接，进游戏用 \(joinAddress)")
        } catch {
            state = .failed(error.localizedDescription)
            append("[EasyTier] 失败：\(error.localizedDescription)")
        }
    }

    func stop() {
        engine?.stop()
        engine = nil
        state = .stopped
        append("[EasyTier] 已停止")
    }

    private func append(_ text: String) {
        if Thread.isMainThread {
            push(text)
        } else {
            DispatchQueue.main.async { self.push(text) }
        }
    }

    private func push(_ text: String) {
        log.append(text)
        if log.count > 200 {
            log.removeFirst(log.count - 200)
        }
    }
}
