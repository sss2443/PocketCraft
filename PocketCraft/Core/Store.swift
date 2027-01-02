import Foundation
import Combine

struct LauncherSettings: Codable {
    var defaultMemoryMB: Int = 2048
    var resolutionWidth: Int = 1280
    var resolutionHeight: Int = 720
    var selectedAccountID: UUID?
    var selectedRuntimeID: String?
    var lastVersionRefresh: Date?
    /// CurseForge 的 API Key（用户自己填，不写在仓库里）
    var curseForgeAPIKey: String?
}

struct PersistedState: Codable {
    var instances: [GameInstance]
    var accounts: [PlayerAccount]
    var settings: LauncherSettings
}

final class LauncherStore: ObservableObject {
    @Published var instances: [GameInstance] = []
    @Published var accounts: [PlayerAccount] = []
    @Published var settings = LauncherSettings()
    @Published var manifest: VersionManifest?
    @Published var phases: [UUID: InstancePhase] = [:]
    @Published var progressByInstance: [UUID: Double] = [:]
    @Published var runtimes: [RuntimeBundle] = []
    @Published var alertMessage: String?

    let log = LogBus()
    let paths: RuntimePaths

    private let stateFile: URL

    init() {
        let manager = FileManager.default
        let documents = manager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let root = documents.appendingPathComponent("PocketCraft", isDirectory: true)
        paths = RuntimePaths(root: root)
        stateFile = root.appendingPathComponent("store.json")
        try? manager.createDirectory(at: root, withIntermediateDirectories: true, attributes: nil)
        load()
    }

    // MARK: - 生命周期

    func bootstrap() {
        refreshRuntimes()
        if accounts.isEmpty {
            let account = PlayerAccount.offline(named: "Steve")
            accounts = [account]
            settings.selectedAccountID = account.id
            save()
        }
        Task { await refreshManifestIfNeeded() }
    }

    func refreshManifestIfNeeded() async {
        if manifest != nil, let last = settings.lastVersionRefresh, Date().timeIntervalSince(last) < 3600 {
            return
        }
        await refreshManifest()
    }

    func refreshManifest() async {
        do {
            let fetched = try await HTTPClient.shared.fetchJSON(VersionManifest.self, from: Endpoint.versionManifest)
            await MainActor.run {
                self.manifest = fetched
                self.settings.lastVersionRefresh = Date()
                self.save()
            }
        } catch {
            await MainActor.run {
                self.alertMessage = error.localizedDescription
                self.log.append("[错误] 版本清单获取失败：\(error.localizedDescription)")
            }
        }
    }

    func refreshRuntimes() {
        runtimes = RuntimeCatalog.scan(paths.runtimes)
    }

    // MARK: - 第三方资源目录

    var curseForgeKey: String? {
        guard let key = settings.curseForgeAPIKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            return nil
        }
        return key
    }

    func setCurseForgeKey(_ key: String?) {
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        settings.curseForgeAPIKey = trimmed.isEmpty ? nil : trimmed
        save()
    }

    // MARK: - 账号

    var currentAccount: PlayerAccount? {
        if let id = settings.selectedAccountID, let account = accounts.first(where: { $0.id == id }) {
            return account
        }
        return accounts.first
    }

    func selectAccount(_ account: PlayerAccount) {
        settings.selectedAccountID = account.id
        save()
    }

    func addOfflineAccount(_ username: String) {
        let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let account = PlayerAccount.offline(named: trimmed)
        accounts.append(account)
        settings.selectedAccountID = account.id
        save()
    }

    func removeAccount(_ account: PlayerAccount) {
        accounts.removeAll { $0.id == account.id }
        if settings.selectedAccountID == account.id {
            settings.selectedAccountID = accounts.first?.id
        }
        save()
    }

    // MARK: - 运行时

    var activeRuntime: RuntimeBundle? {
        if let id = settings.selectedRuntimeID, let runtime = runtimes.first(where: { $0.id == id }) {
            return runtime
        }
        return runtimes.first
    }

    func selectRuntime(_ runtime: RuntimeBundle) {
        settings.selectedRuntimeID = runtime.id
        save()
    }

    // MARK: - 实例

    func phase(for id: UUID) -> InstancePhase {
        phases[id] ?? .idle
    }

    func createInstance(name: String, versionID: String, loader: LoaderKind, loaderVersion: String?, memoryMB: Int) -> GameInstance {
        let instance = GameInstance(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? versionID : name,
            versionID: versionID,
            loader: loader,
            loaderVersion: loaderVersion,
            memoryMB: memoryMB
        )
        instances.insert(instance, at: 0)
        save()
        return instance
    }

    func update(_ instance: GameInstance) {
        guard let index = instances.firstIndex(where: { $0.id == instance.id }) else { return }
        instances[index] = instance
        save()
    }

    func delete(_ instance: GameInstance) {
        instances.removeAll { $0.id == instance.id }
        phases[instance.id] = nil
        progressByInstance[instance.id] = nil
        try? FileManager.default.removeItem(at: paths.instanceDirectory(instance))
        save()
    }

    func setInstalled(_ id: UUID) {
        guard let index = instances.firstIndex(where: { $0.id == id }) else { return }
        instances[index].installedAt = Date()
        save()
    }

    // MARK: - 安装

    func install(_ instance: GameInstance) {
        guard !phase(for: instance.id).isBusy else { return }
        setPhase(instance.id, .working("准备中", 0))
        log.append("[PocketCraft] 开始安装 \(instance.name)（\(instance.versionLabel)）")

        Task {
            do {
                let resolved = try await VersionResolver.resolve(
                    instance: instance,
                    paths: self.paths,
                    manifest: self.manifest
                ) { step in
                    self.setPhase(instance.id, .working(step, self.progressByInstance[instance.id] ?? 0))
                }

                let installer = Installer(paths: self.paths)
                try await installer.install(instance: instance, resolved: resolved) { step, value in
                    self.setPhase(instance.id, .working(step, value))
                }

                self.setInstalled(instance.id)
                self.setPhase(instance.id, .idle)
                self.log.append("[PocketCraft] 安装完成：\(resolved.versionID)，依赖 \(resolved.libraries.count) 项")
                await MainActor.run {
                    self.alertMessage = "\(instance.name) 安装完成"
                }
            } catch {
                self.setPhase(instance.id, .failed(error.localizedDescription))
                self.log.append("[错误] 安装失败：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - 启动

    func launch(_ instance: GameInstance) {
        guard !phase(for: instance.id).isBusy else { return }
        guard let account = currentAccount else {
            alertMessage = "请先在「账号」页添加一个离线账号"
            return
        }
        guard instance.installedAt != nil else {
            alertMessage = "先点「安装」把版本文件和资源下完"
            return
        }

        setPhase(instance.id, .working("准备启动", 0))
        log.append("[PocketCraft] 准备启动 \(instance.name)（\(instance.versionLabel)）")

        Task {
            do {
                let resolved = try await VersionResolver.resolve(
                    instance: instance,
                    paths: self.paths,
                    manifest: self.manifest
                ) { step in
                    self.log.append("[PocketCraft] \(step)")
                }

                let plan = ArgumentBuilder.plan(
                    instance: instance,
                    resolved: resolved,
                    account: account,
                    paths: self.paths,
                    memoryMB: instance.memoryMB,
                    resolution: (self.settings.resolutionWidth, self.settings.resolutionHeight)
                )

                let runtime: GameRuntime
                if let active = self.activeRuntime, active.isUsable {
                    runtime = JNIRuntime(bundle: active)
                } else {
                    runtime = UnavailableRuntime()
                }

                self.setPhase(instance.id, .starting)
                try runtime.launch(plan: plan) { line in
                    self.log.append(line)
                }
                self.markRunning(instance.id)
            } catch {
                self.setPhase(instance.id, .failed(error.localizedDescription))
                self.log.append("[错误] \(error.localizedDescription)")
            }
        }
    }

    func markRunning(_ id: UUID) {
        setPhase(id, .running)
        guard let index = instances.firstIndex(where: { $0.id == id }) else { return }
        instances[index].lastPlayedAt = Date()
        save()
    }

    func resetPhase(_ id: UUID) {
        setPhase(id, .idle)
    }

    func setPhase(_ id: UUID, _ phase: InstancePhase) {
        let apply = {
            self.phases[id] = phase
            if case let .working(_, value) = phase {
                self.progressByInstance[id] = value
            }
        }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }

    // MARK: - 维护

    func clearCache() {
        let manager = FileManager.default
        try? manager.removeItem(at: paths.libraries)
        try? manager.removeItem(at: paths.assets)
        for instance in instances {
            var copy = instance
            copy.installedAt = nil
            update(copy)
        }
        log.append("[PocketCraft] 已清理 libraries 与 assets 缓存")
        alertMessage = "缓存已清理，实例需要重新安装"
    }

    // MARK: - 持久化

    func save() {
        let state = PersistedState(instances: instances, accounts: accounts, settings: settings)
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: stateFile, options: .atomic)
    }

    private func load() {
        guard let data = try? Data(contentsOf: stateFile),
              let state = try? JSONDecoder().decode(PersistedState.self, from: data) else {
            return
        }
        instances = state.instances
        accounts = state.accounts
        settings = state.settings
    }
}
