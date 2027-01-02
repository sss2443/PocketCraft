import SwiftUI

// MARK: - 下载页

struct DownloadView: View {
    @EnvironmentObject var store: LauncherStore
    @StateObject private var browser = CatalogBrowser()

    @State private var source: CatalogSource = .modrinth
    @State private var kind: ResourceKind = .shader
    @State private var query = ""
    @State private var targetInstanceID: UUID?
    @State private var selectedItem: RemoteItem?

    @State private var keyDraft = ""
    @State private var keyMessage: String?

    @State private var linkInput = ""
    @State private var linkMessage: String?
    @State private var linkBusy = false

    private var targetInstance: GameInstance? {
        if let id = targetInstanceID, let found = store.instances.first(where: { $0.id == id }) {
            return found
        }
        return store.instances.first
    }

    private var keyPreview: String {
        guard let key = store.curseForgeKey else { return "" }
        return String(key.prefix(6))
    }

    var body: some View {
        NavigationView {
            ZStack {
                PCTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        sourceCard
                        if source.needsKey {
                            keyCard
                        }
                        targetCard
                        kindChips
                        searchCard
                        resultList
                        directLinkCard
                    }
                    .padding(18)
                }
            }
            .navigationTitle("下载")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { store.refreshRuntimes() }) {
                        Image(systemName: "arrow.clockwise").foregroundColor(PCTheme.accent)
                    }
                }
            }
            .sheet(item: $selectedItem) { item in
                ResourceDetailView(item: item, kind: kind, targetInstanceID: targetInstance?.id)
                    .environmentObject(store)
            }
            .onAppear { refresh() }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    // MARK: - 区块

    private var sourceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("来源", selection: $source) {
                ForEach(CatalogSource.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(SegmentedPickerStyle())
            .onChange(of: source) { _ in
                if !source.kinds.contains(kind) {
                    kind = source.kinds[0]
                }
                refresh()
            }
            Text(source == .modrinth
                 ? "Modrinth 公开接口，不要密钥。它只有光影 / 资源包 / 模组 / 数据包，没有地图。"
                 : "CurseForge 接口需要 x-api-key。填一次存在本机 store.json，不进仓库。")
                .font(.caption2)
                .foregroundColor(PCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }

    private var keyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: store.curseForgeKey == nil ? "key.slash" : "key.fill")
                    .foregroundColor(store.curseForgeKey == nil ? PCTheme.warning : PCTheme.accent)
                Text("CurseForge API Key")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Spacer()
                if store.curseForgeKey != nil {
                    Button("清除") {
                        store.setCurseForgeKey(nil)
                        keyMessage = "已清除"
                        refresh()
                    }
                    .font(.caption2)
                    .foregroundColor(PCTheme.danger)
                }
            }

            if store.curseForgeKey == nil {
                Text("去 console.curseforge.com 登录后进「API Keys」→「Create API Key」拿一串 key，粘到这里。免费非商业用途即可。")
                    .font(.caption2)
                    .foregroundColor(PCTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    SecureField("粘贴 x-api-key", text: $keyDraft)
                        .textFieldStyle(PlainTextFieldStyle())
                        .padding(9)
                        .background(PCTheme.surfaceRaised)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .disableAutocorrection(true)
                        .autocapitalization(.none)
                    Button(action: saveKey) {
                        Text("保存")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(PCTheme.accent)
                            .foregroundColor(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } else {
                Text("已配置（\(keyPreview)…），地图 / 模组 / 资源包 / 光影 / 数据包都能直接搜。")
                    .font(.caption2)
                    .foregroundColor(PCTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let keyMessage = keyMessage {
                Text(keyMessage)
                    .font(.caption2)
                    .foregroundColor(PCTheme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }

    private var targetCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("作用到哪个实例").font(.subheadline.weight(.semibold)).foregroundColor(.white)
            if store.instances.isEmpty {
                Text("还没有实例，先回「实例」页建一个")
                    .font(.caption)
                    .foregroundColor(PCTheme.warning)
            } else {
                Picker("实例", selection: Binding(
                    get: { targetInstance?.id ?? store.instances[0].id },
                    set: { targetInstanceID = $0 }
                )) {
                    ForEach(store.instances) { instance in
                        Text("\(instance.name) · \(instance.versionLabel)").tag(instance.id)
                    }
                }
                .pickerStyle(MenuPickerStyle())
                if let instance = targetInstance {
                    Text("目标目录：instances/\(instance.id.uuidString.prefix(8))…/\(kind.directory)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(PCTheme.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .card()
    }

    private var kindChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(source.kinds) { item in
                    Button(action: {
                        kind = item
                        refresh()
                    }) {
                        HStack(spacing: 6) {
                            Image(systemName: item.symbol).font(.system(size: 11, weight: .semibold))
                            Text(item.title).font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(kind == item ? PCTheme.accent : PCTheme.surface)
                        .foregroundColor(kind == item ? .black : PCTheme.textSecondary)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var searchCard: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(PCTheme.textSecondary)
            TextField("搜索 \(source.title) 的\(kind.title)", text: $query, onCommit: { refresh() })
                .textFieldStyle(PlainTextFieldStyle())
                .foregroundColor(.white)
                .disableAutocorrection(true)
                .autocapitalization(.none)
            if !query.isEmpty {
                Button(action: {
                    query = ""
                    refresh()
                }) {
                    Image(systemName: "xmark.circle.fill").foregroundColor(PCTheme.textSecondary)
                }
            }
        }
        .padding(10)
        .background(PCTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var resultList: some View {
        VStack(spacing: 10) {
            if browser.isLoading {
                HStack(spacing: 8) {
                    ProgressView().progressViewStyle(CircularProgressViewStyle(tint: PCTheme.accent))
                    Text("正在从 \(source.title) 拉列表").font(.caption).foregroundColor(PCTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 14)
            }
            if let message = browser.message {
                Text(message)
                    .font(.caption)
                    .foregroundColor(PCTheme.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .card(padding: 12)
            }
            ForEach(browser.items) { item in
                Button(action: { selectedItem = item }) {
                    HStack(alignment: .top, spacing: 12) {
                        AsyncImage(url: item.iconURL) { image in
                            image.resizable().aspectRatio(contentMode: .fill)
                        } placeholder: {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(PCTheme.surfaceRaised)
                        }
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title).font(.subheadline.weight(.semibold)).foregroundColor(.white)
                            Text(item.summary)
                                .font(.caption2)
                                .foregroundColor(PCTheme.textSecondary)
                                .lineLimit(2)
                            Text("↓ \(item.downloadsLabel) · \(item.source.title)")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(PCTheme.accent)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(PCTheme.textSecondary)
                    }
                    .card(padding: 12)
                }
                .buttonStyle(PlainButtonStyle())
            }
            if browser.canLoadMore {
                Button(action: loadMore) {
                    HStack(spacing: 6) {
                        if browser.isLoadingMore {
                            ProgressView().progressViewStyle(CircularProgressViewStyle(tint: PCTheme.textSecondary))
                        }
                        Text(browser.isLoadingMore ? "加载中" : "加载更多")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(PCTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(PCTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
    }

    private var directLinkCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "doc.zipper").foregroundColor(PCTheme.accent)
                Text("直链导入（不需要 Key）").font(.subheadline.weight(.semibold)).foregroundColor(.white)
                Spacer()
            }
            Text("填一个 .zip 直链，下完按目录结构解包进 saves/。适用于地图站、网盘、自己传的存档。")
                .font(.caption2)
                .foregroundColor(PCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                TextField("https://…/map.zip", text: $linkInput)
                    .textFieldStyle(PlainTextFieldStyle())
                    .padding(9)
                    .background(PCTheme.surfaceRaised)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .disableAutocorrection(true)
                    .autocapitalization(.none)

                Button(action: installFromLink) {
                    if linkBusy {
                        ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .black))
                            .frame(width: 54, height: 32)
                    } else {
                        Text("导入")
                            .font(.caption.weight(.semibold))
                            .frame(width: 54, height: 32)
                    }
                }
                .background(PCTheme.accent)
                .foregroundColor(.black)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .disabled(linkBusy || targetInstance == nil)
            }

            if let linkMessage = linkMessage {
                Text(linkMessage)
                    .font(.caption2)
                    .foregroundColor(PCTheme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }

    // MARK: - 动作

    private func refresh() {
        Task {
            await browser.search(
                source: source,
                kind: kind,
                query: query,
                key: store.curseForgeKey,
                gameVersion: targetInstance?.versionID
            )
        }
    }

    private func loadMore() {
        Task {
            await browser.loadMore(
                source: source,
                kind: kind,
                query: query,
                key: store.curseForgeKey,
                gameVersion: targetInstance?.versionID
            )
        }
    }

    private func saveKey() {
        store.setCurseForgeKey(keyDraft)
        keyDraft = ""
        keyMessage = "已保存，正在验证…"
        Task {
            do {
                let result = try await RemoteCatalog.search(
                    source: .curseforge,
                    kind: kind,
                    query: query,
                    page: 0,
                    key: store.curseForgeKey,
                    gameVersion: targetInstance?.versionID
                )
                await MainActor.run {
                    self.keyMessage = "Key 可用，已拿到 \(result.count) 条结果"
                    self.browser.items = result
                    self.browser.canLoadMore = result.count >= 20
                    self.browser.message = result.isEmpty ? "没有搜到结果" : nil
                }
            } catch {
                await MainActor.run {
                    self.keyMessage = error.localizedDescription
                }
            }
        }
    }

    private func installFromLink() {
        guard let instance = targetInstance else { return }
        let raw = linkInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw), let scheme = url.scheme, scheme.lowercased().hasPrefix("http") else {
            linkMessage = "填一个 http(s) 的 zip 直链"
            return
        }
        linkBusy = true
        linkMessage = nil
        Task {
            do {
                let temporary = FileManager.default.temporaryDirectory
                    .appendingPathComponent("pc-link-\(UUID().uuidString).zip")
                try await HTTPClient.shared.download(url, to: temporary)
                let name = url.deletingPathExtension().lastPathComponent
                let destination = try WorldInstaller.install(
                    archive: temporary,
                    name: name,
                    instance: instance,
                    paths: store.paths
                )
                try? FileManager.default.removeItem(at: temporary)
                await MainActor.run {
                    self.linkBusy = false
                    self.linkMessage = "已装到 saves/\(destination.lastPathComponent)"
                }
                store.log.append("[地图] \(destination.lastPathComponent) 已导入 \(instance.name)")
            } catch {
                await MainActor.run {
                    self.linkBusy = false
                    self.linkMessage = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - 浏览器状态

final class CatalogBrowser: ObservableObject {
    @Published var items: [RemoteItem] = []
    @Published var isLoading = false
    @Published var isLoadingMore = false
    @Published var message: String?
    @Published var canLoadMore = false

    private var page = 0

    func search(source: CatalogSource, kind: ResourceKind, query: String, key: String?, gameVersion: String?) async {
        await MainActor.run {
            self.page = 0
            self.isLoading = true
            self.message = nil
            self.canLoadMore = false
        }
        do {
            let result = try await RemoteCatalog.search(
                source: source,
                kind: kind,
                query: query,
                page: 0,
                key: key,
                gameVersion: gameVersion
            )
            await MainActor.run {
                self.items = result
                self.isLoading = false
                self.canLoadMore = result.count >= 20
                self.message = result.isEmpty ? "没有搜到结果" : nil
            }
        } catch {
            await MainActor.run {
                self.items = []
                self.isLoading = false
                self.canLoadMore = false
                self.message = error.localizedDescription
            }
        }
    }

    func loadMore(source: CatalogSource, kind: ResourceKind, query: String, key: String?, gameVersion: String?) async {
        guard canLoadMore, !isLoadingMore else { return }
        await MainActor.run { self.isLoadingMore = true }
        let next = page + 1
        do {
            let result = try await RemoteCatalog.search(
                source: source,
                kind: kind,
                query: query,
                page: next,
                key: key,
                gameVersion: gameVersion
            )
            await MainActor.run {
                self.page = next
                self.items.append(contentsOf: result)
                self.isLoadingMore = false
                self.canLoadMore = result.count >= 20
            }
        } catch {
            await MainActor.run {
                self.isLoadingMore = false
                self.canLoadMore = false
                self.message = error.localizedDescription
            }
        }
    }
}

// MARK: - 详情

struct ResourceDetailView: View {
    let item: RemoteItem
    let kind: ResourceKind
    let targetInstanceID: UUID?

    @EnvironmentObject var store: LauncherStore
    @Environment(\.presentationMode) private var presentationMode

    @State private var versions: [RemoteVersion] = []
    @State private var isLoading = true
    @State private var workingID: String?
    @State private var message: String?
    @State private var installed: Set<String> = []

    private var instance: GameInstance? {
        if let id = targetInstanceID, let found = store.instances.first(where: { $0.id == id }) {
            return found
        }
        return store.instances.first
    }

    var body: some View {
        NavigationView {
            ZStack {
                PCTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        header
                        if let message = message {
                            Text(message)
                                .font(.caption)
                                .foregroundColor(PCTheme.accent)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .card(padding: 12)
                        }
                        versionList
                    }
                    .padding(18)
                }
            }
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { presentationMode.wrappedValue.dismiss() }
                }
            }
            .onAppear { Task { await load() } }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.summary)
                .font(.caption)
                .foregroundColor(PCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("↓ \(item.downloadsLabel) · \(item.source.title) · \(kind.title)")
                .font(.caption2)
                .foregroundColor(PCTheme.accent)
            if let instance = instance {
                Text("按 \(instance.versionLabel) 筛选")
                    .font(.caption2)
                    .foregroundColor(PCTheme.textSecondary)
            } else {
                Text("没有实例，先建实例再装")
                    .font(.caption2)
                    .foregroundColor(PCTheme.warning)
            }
            if kind == .world {
                Text("地图会解包到 saves/<名字>/，重名自动加 -2。")
                    .font(.caption2)
                    .foregroundColor(PCTheme.textSecondary)
            }
            if kind == .datapack {
                Text("数据包按世界生效：装进 datapacks/ 后还要放进 saves/<世界>/datapacks。")
                    .font(.caption2)
                    .foregroundColor(PCTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }

    private var versionList: some View {
        VStack(spacing: 10) {
            if isLoading {
                HStack(spacing: 8) {
                    ProgressView().progressViewStyle(CircularProgressViewStyle(tint: PCTheme.accent))
                    Text("读取可用文件").font(.caption).foregroundColor(PCTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 14)
            } else if versions.isEmpty {
                Text("这个版本没有匹配的文件，换个实例版本或加载器再试")
                    .font(.caption)
                    .foregroundColor(PCTheme.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .card(padding: 12)
            }
            ForEach(versions) { version in
                versionRow(version)
            }
        }
    }

    private func versionRow(_ version: RemoteVersion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(version.title).font(.caption.weight(.semibold)).foregroundColor(.white)
                Spacer()
                Text(version.sizeLabel).font(.system(size: 10)).foregroundColor(PCTheme.textSecondary)
            }
            Text(version.subtitle)
                .font(.system(size: 10))
                .foregroundColor(PCTheme.textSecondary)
                .lineLimit(1)

            Button(action: { install(version) }) {
                HStack(spacing: 6) {
                    if workingID == version.id {
                        ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .black))
                    } else {
                        Image(systemName: installed.contains(version.fileName) ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                    }
                    Text(workingID == version.id ? "下载中" : (installed.contains(version.fileName) ? "已安装" : "安装"))
                        .font(.caption.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(PCTheme.accent)
                .foregroundColor(.black)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .disabled(workingID != nil || instance == nil)
        }
        .card(padding: 12)
    }

    private func load() async {
        let instance = self.instance
        do {
            let list = try await RemoteCatalog.versions(
                item: item,
                kind: kind,
                gameVersion: instance?.versionID,
                loader: instance?.loader ?? .vanilla,
                key: store.curseForgeKey
            )
            var present: Set<String> = []
            if let instance = instance {
                for version in list where RemoteCatalog.isInstalled(fileName: version.fileName, kind: kind, instance: instance, paths: store.paths) {
                    present.insert(version.fileName)
                }
            }
            let snapshot = present
            await MainActor.run {
                self.versions = list
                self.installed = snapshot
                self.isLoading = false
            }
        } catch {
            await MainActor.run {
                self.isLoading = false
                self.message = error.localizedDescription
            }
        }
    }

    private func install(_ version: RemoteVersion) {
        guard let instance = instance else { return }
        workingID = version.id
        message = nil
        Task {
            do {
                let target = try await RemoteCatalog.install(
                    item: item,
                    version: version,
                    kind: kind,
                    instance: instance,
                    paths: store.paths,
                    key: store.curseForgeKey
                )
                let isWorld = kind == .world
                await MainActor.run {
                    self.workingID = nil
                    self.installed.insert(version.fileName)
                    self.message = isWorld
                        ? "已装到 saves/\(target.lastPathComponent)"
                        : "已放到 \(kind.directory)/\(target.lastPathComponent)"
                }
                store.log.append("[资源] \(version.fileName) 已安装到 \(instance.name)")
            } catch {
                await MainActor.run {
                    self.workingID = nil
                    self.message = error.localizedDescription
                }
            }
        }
    }
}
