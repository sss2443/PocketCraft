import SwiftUI

struct NewInstanceView: View {
    @EnvironmentObject var store: LauncherStore
    @Environment(\.presentationMode) private var presentationMode

    @State private var name = ""
    @State private var selectedVersion = ""
    @State private var loader: LoaderKind = .vanilla
    @State private var query = ""
    @State private var memory = 2048
    @State private var fabricVersions: [String] = []
    @State private var selectedFabricLoader = ""
    @State private var isLoadingFabric = false
    @State private var errorText: String?

    private var versions: [VersionManifest.Entry] {
        let all = store.manifest?.versions ?? []
        let releases = all.filter { $0.isRelease }
        let source = releases.isEmpty ? all : releases
        if query.isEmpty { return source }
        return source.filter { $0.id.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationView {
            ZStack {
                PCTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 16) {
                        nameCard
                        versionCard
                        loaderCard
                        memoryCard
                        if let errorText = errorText {
                            Text(errorText)
                                .font(.caption)
                                .foregroundColor(PCTheme.danger)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle("新建实例")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("创建") { create() }
                        .disabled(selectedVersion.isEmpty)
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear {
            if store.manifest == nil {
                Task { await store.refreshManifest() }
            }
            if selectedVersion.isEmpty {
                selectedVersion = versions.first?.id ?? ""
            }
            memory = store.settings.defaultMemoryMB
        }
        .onChange(of: loader) { newValue in
            if newValue == .fabric && fabricVersions.isEmpty {
                loadFabricVersions()
            }
        }
    }

    private var nameCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("实例名称").font(.caption).foregroundColor(PCTheme.textSecondary)
            TextField("留空就用版本号", text: $name)
                .textFieldStyle(PlainTextFieldStyle())
                .padding(10)
                .background(PCTheme.surfaceRaised)
                .foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .card()
    }

    private var versionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("游戏版本").font(.subheadline.weight(.semibold)).foregroundColor(.white)
                Spacer()
                Text(selectedVersion.isEmpty ? "未选择" : selectedVersion)
                    .font(.caption)
                    .foregroundColor(PCTheme.accent)
            }

            TextField("搜索版本", text: $query)
                .textFieldStyle(PlainTextFieldStyle())
                .padding(8)
                .background(PCTheme.surfaceRaised)
                .foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            if store.manifest == nil {
                HStack(spacing: 8) {
                    ProgressView().progressViewStyle(CircularProgressViewStyle(tint: PCTheme.accent))
                    Text("正在拉取版本清单").font(.caption).foregroundColor(PCTheme.textSecondary)
                }
                .padding(.vertical, 10)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(versions.prefix(60))) { entry in
                        Button(action: { selectedVersion = entry.id }) {
                            HStack {
                                Text(entry.id)
                                    .font(.system(size: 14, weight: .medium, design: .monospaced))
                                    .foregroundColor(.white)
                                Spacer()
                                if entry.id == selectedVersion {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(PCTheme.accent)
                                }
                            }
                            .padding(.vertical, 9)
                            .padding(.horizontal, 6)
                            .background(entry.id == selectedVersion ? PCTheme.accent.opacity(0.10) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
                if versions.count > 60 {
                    Text("共 \(versions.count) 个版本，用搜索缩小范围")
                        .font(.caption2)
                        .foregroundColor(PCTheme.textSecondary)
                        .padding(.top, 6)
                }
            }
        }
        .card()
    }

    private var loaderCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("加载器").font(.subheadline.weight(.semibold)).foregroundColor(.white)
            Picker("加载器", selection: $loader) {
                ForEach(LoaderKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(SegmentedPickerStyle())

            if loader == .fabric {
                if isLoadingFabric {
                    HStack(spacing: 8) {
                        ProgressView().progressViewStyle(CircularProgressViewStyle(tint: PCTheme.accent))
                        Text("正在获取 Fabric 版本").font(.caption).foregroundColor(PCTheme.textSecondary)
                    }
                } else if fabricVersions.isEmpty {
                    Text("没有取到 Fabric 加载器版本").font(.caption).foregroundColor(PCTheme.warning)
                } else {
                    Text("加载器版本").font(.caption).foregroundColor(PCTheme.textSecondary)
                    Picker("Fabric", selection: $selectedFabricLoader) {
                        ForEach(fabricVersions, id: \.self) { version in
                            Text(version).tag(version)
                        }
                    }
                    .pickerStyle(MenuPickerStyle())
                }
            }
        }
        .card()
    }

    private var memoryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("内存").font(.subheadline.weight(.semibold)).foregroundColor(.white)
                Spacer()
                Text("\(memory) MB").font(.caption).foregroundColor(PCTheme.accent)
            }
            Stepper("", value: $memory, in: 1024...8192, step: 512)
                .labelsHidden()
            Text("iOS 上建议 1536–3072 MB，开光影再往上加。")
                .font(.caption2)
                .foregroundColor(PCTheme.textSecondary)
        }
        .card()
    }

    private func loadFabricVersions() {
        isLoadingFabric = true
        Task {
            do {
                let list = try await FabricAPI.loaderVersions()
                await MainActor.run {
                    self.fabricVersions = list
                    if self.selectedFabricLoader.isEmpty {
                        self.selectedFabricLoader = list.first ?? ""
                    }
                    self.isLoadingFabric = false
                }
            } catch {
                await MainActor.run {
                    self.errorText = error.localizedDescription
                    self.isLoadingFabric = false
                }
            }
        }
    }

    private func create() {
        guard !selectedVersion.isEmpty else { return }
        var loaderVersion: String?
        if loader == .fabric {
            guard !selectedFabricLoader.isEmpty else {
                errorText = "Fabric 加载器版本还没取到，稍等或者切回 Vanilla"
                return
            }
            loaderVersion = selectedFabricLoader
        }
        let instance = store.createInstance(
            name: name,
            versionID: selectedVersion,
            loader: loader,
            loaderVersion: loaderVersion,
            memoryMB: memory
        )
        presentationMode.wrappedValue.dismiss()
        store.install(instance)
    }
}
