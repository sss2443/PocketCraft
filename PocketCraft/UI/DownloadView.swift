import SwiftUI

// MARK: - 下载页

struct DownloadView: View {
    @EnvironmentObject var store: LauncherStore
    @StateObject private var browser = ResourceBrowser()

    @State private var kind: ResourceKind = .shader
    @State private var query = ""
    @State private var targetInstanceID: UUID?
    @State private var selectedProject: ModrinthSearchResponse.Hit?

    @State private var worldURL = ""
    @State private var worldMessage: String?
    @State private var worldBusy = false

    private var targetInstance: GameInstance? {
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
                        runtimeCard
                        targetCard
                        kindCard
                        searchCard
                        resultList
                        worldCard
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
            .sheet(item: $selectedProject) { project in
                ResourceDetailView(project: project, kind: kind, targetInstanceID: targetInstance?.id)
                    .environmentObject(store)
            }
            .onAppear {
                if browser.hits.isEmpty {
                    Task { await browser.search(kind: kind, query: query) }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var runtimeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "cpu").foregroundColor(PCTheme.warning)
                Text("Java 运行时").font(.subheadline.weight(.semibold)).foregroundColor(.white)
                Spacer()
                Text(store.runtimes.isEmpty ? "未安装" : "\(store.runtimes.count) 个")
                    .font(.caption2)
                    .foregroundColor(store.runtimes.isEmpty ? PCTheme.warning : PCTheme.accent)
            }
            Text("安装包里带了 Java 8 / 17 / 21 / 25 四套运行时，首次启动直接挂到 Documents/PocketCraft/runtimes。图形层还没接，所以认得出运行时也看不到画面。")
                .font(.caption)
                .foregroundColor(PCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(store.runtimes) { runtime in
                HStack(spacing: 8) {
                    Image(systemName: runtime.isUsable ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(runtime.isUsable ? PCTheme.accent : PCTheme.warning)
                    Text(runtime.name).font(.caption).foregroundColor(.white)
                    Spacer()
                }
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

    private var kindCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("类型", selection: $kind) {
                ForEach(ResourceKind.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(SegmentedPickerStyle())
            .onChange(of: kind) { _ in
                Task { await browser.search(kind: kind, query: query) }
            }
            Text("数据来自 Modrinth 公开接口，按下载量排，点开能按你实例的版本和加载器筛。")
                .font(.caption2)
                .foregroundColor(PCTheme.textSecondary)
        }
        .card()
    }

    private var searchCard: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(PCTheme.textSecondary)
            TextField("搜索 \(kind.title)", text: $query, onCommit: {
                Task { await browser.search(kind: kind, query: query) }
            })
            .textFieldStyle(PlainTextFieldStyle())
            .foregroundColor(.white)
            .disableAutocorrection(true)
            .autocapitalization(.none)
            if !query.isEmpty {
                Button(action: {
                    query = ""
                    Task { await browser.search(kind: kind, query: "") }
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
                    Text("正在从 Modrinth 拉列表").font(.caption).foregroundColor(PCTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 14)
            }
            if let message = browser.message {
                Text(message)
                    .font(.caption)
                    .foregroundColor(PCTheme.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: 12)
            }
            ForEach(browser.hits) { hit in
                Button(action: { selectedProject = hit }) {
                    HStack(alignment: .top, spacing: 12) {
                        AsyncImage(url: hit.icon_url.flatMap { URL(string: $0) }) { image in
                            image.resizable().aspectRatio(contentMode: .fill)
                        } placeholder: {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(PCTheme.surfaceRaised)
                        }
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                        VStack(alignment: .leading, spacing: 4) {
                            Text(hit.title).font(.subheadline.weight(.semibold)).foregroundColor(.white)
                            Text(hit.description)
                                .font(.caption2)
                                .foregroundColor(PCTheme.textSecondary)
                                .lineLimit(2)
                            Text("↓ \(hit.downloadsLabel)")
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
        }
    }

    private var worldCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "map").foregroundColor(PCTheme.accent)
                Text("地图 / 存档").font(.subheadline.weight(.semibold)).foregroundColor(.white)
                Spacer()
            }
            Text("Modrinth 没有地图分类（它只收 mod / modpack / 资源包 / 光影 / 数据包），CurseForge 的目录接口需要 API key 且被 Cloudflare 挡在外面。所以这里不摆假目录：填一个 .zip 直链，下完解包进 saves/。")
                .font(.caption2)
                .foregroundColor(PCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                TextField("https://…/map.zip", text: $worldURL)
                    .textFieldStyle(PlainTextFieldStyle())
                    .padding(9)
                    .background(PCTheme.surfaceRaised)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .disableAutocorrection(true)
                    .autocapitalization(.none)

                Button(action: installWorld) {
                    if worldBusy {
                        ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .black))
                            .frame(width: 54, height: 32)
                    } else {
                        Text("安装")
                            .font(.caption.weight(.semibold))
                            .frame(width: 54, height: 32)
                    }
                }
                .background(PCTheme.accent)
                .foregroundColor(.black)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .disabled(worldBusy || targetInstance == nil)
            }

            if let worldMessage = worldMessage {
                Text(worldMessage)
                    .font(.caption2)
                    .foregroundColor(PCTheme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }

    private func installWorld() {
        guard let instance = targetInstance else {
            worldMessage = "先建一个实例"
            return
        }
        let raw = worldURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw), let scheme = url.scheme, scheme.lowercased().hasPrefix("http") else {
            worldMessage = "填一个 http(s) 的 zip 直链"
            return
        }
        worldBusy = true
        worldMessage = nil

        Task {
            do {
                let temporary = FileManager.default.temporaryDirectory
                    .appendingPathComponent("pc-map-\(UUID().uuidString).zip")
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
                    self.worldBusy = false
                    self.worldMessage = "已装到 saves/\(destination.lastPathComponent)"
                }
                store.log.append("[地图] \(destination.lastPathComponent) 已安装到 \(instance.name)")
            } catch {
                await MainActor.run {
                    self.worldBusy = false
                    self.worldMessage = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - 资源详情

struct ResourceDetailView: View {
    let project: ModrinthSearchResponse.Hit
    let kind: ResourceKind
    let targetInstanceID: UUID?

    @EnvironmentObject var store: LauncherStore
    @Environment(\.presentationMode) private var presentationMode

    @State private var versions: [ModrinthVersion] = []
    @State private var isLoading = true
    @State private var installingID: String?
    @State private var message: String?
    @State private var installedNames: Set<String> = []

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
                                .card(padding: 12)
                        }
                        versionList
                    }
                    .padding(18)
                }
            }
            .navigationTitle(project.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { presentationMode.wrappedValue.dismiss() }
                }
            }
            .onAppear {
                Task { await load() }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(project.description)
                .font(.caption)
                .foregroundColor(PCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("↓ \(project.downloadsLabel) · \(kind.title)")
                .font(.caption2)
                .foregroundColor(PCTheme.accent)
            if let instance = instance {
                Text("按 \(instance.versionID)\(instance.loader == .vanilla ? "" : " + \(instance.loader.title)") 筛选")
                    .font(.caption2)
                    .foregroundColor(PCTheme.textSecondary)
            } else {
                Text("没有实例，先建实例再装")
                    .font(.caption2)
                    .foregroundColor(PCTheme.warning)
            }
            if kind == .datapack {
                Text("数据包是按世界生效的，装进 datapacks/ 之后还要放进 saves/<世界>/datapacks 才会加载。")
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
                    Text("读取可用版本").font(.caption).foregroundColor(PCTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 14)
            } else if versions.isEmpty {
                Text("这个版本没有匹配的文件，换个实例版本或加载器再试")
                    .font(.caption)
                    .foregroundColor(PCTheme.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: 12)
            }
            ForEach(versions) { version in
                versionRow(version)
            }
        }
    }

    private func versionRow(_ version: ModrinthVersion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(version.name).font(.caption.weight(.semibold)).foregroundColor(.white)
                Spacer()
                Text(version.sizeLabel).font(.system(size: 10)).foregroundColor(PCTheme.textSecondary)
            }
            Text("\(version.version_number) · \(version.game_versions.prefix(3).joined(separator: ", "))")
                .font(.system(size: 10))
                .foregroundColor(PCTheme.textSecondary)
                .lineLimit(1)

            Button(action: { install(version) }) {
                HStack(spacing: 6) {
                    if installingID == version.id {
                        ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .black))
                    } else {
                        Image(systemName: installedNames.contains(version.id) ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                    }
                    Text(installingID == version.id ? "下载中" : (installedNames.contains(version.id) ? "已安装" : "安装"))
                        .font(.caption.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(PCTheme.accent)
                .foregroundColor(.black)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .disabled(installingID != nil || instance == nil)
        }
        .card(padding: 12)
    }

    private func load() async {
        let instance = self.instance
        do {
            let list = try await ModrinthAPI.versions(
                projectID: project.project_id,
                gameVersion: instance?.versionID,
                loader: kind == .mod ? instance?.loader.rawValue : nil
            )
            await MainActor.run {
                self.versions = list
                self.isLoading = false
                if let instance = instance {
                    var installed: Set<String> = []
                    for version in list {
                        guard let file = version.primaryFile else { continue }
                        if ResourceInstaller.isInstalled(file: file, kind: kind, instance: instance, paths: store.paths) {
                            installed.insert(version.id)
                        }
                    }
                    self.installedNames = installed
                }
            }
        } catch {
            await MainActor.run {
                self.isLoading = false
                self.message = error.localizedDescription
            }
        }
    }

    private func install(_ version: ModrinthVersion) {
        guard let instance = instance, let file = version.primaryFile else { return }
        installingID = version.id
        message = nil
        Task {
            do {
                let target = try await ResourceInstaller.install(
                    file: file,
                    kind: kind,
                    instance: instance,
                    paths: store.paths
                )
                await MainActor.run {
                    self.installingID = nil
                    self.installedNames.insert(version.id)
                    self.message = "已放到 \(kind.directory)/\(target.lastPathComponent)"
                }
                store.log.append("[资源] \(file.filename) 已安装到 \(instance.name)")
            } catch {
                await MainActor.run {
                    self.installingID = nil
                    self.message = error.localizedDescription
                }
            }
        }
    }
}
