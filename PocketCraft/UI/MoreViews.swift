import SwiftUI

// MARK: - 账号

struct AccountsView: View {
    @EnvironmentObject var store: LauncherStore
    @State private var showAdd = false
    @State private var newName = ""

    var body: some View {
        NavigationView {
            ZStack {
                PCTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        ForEach(store.accounts) { account in
                            accountRow(account)
                        }
                        infoCard
                    }
                    .padding(18)
                }
            }
            .navigationTitle("账号")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { showAdd = true }) {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(PCTheme.accent)
                    }
                }
            }
            .sheet(isPresented: $showAdd) { addSheet }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private func accountRow(_ account: PlayerAccount) -> some View {
        Button(action: { store.selectAccount(account) }) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(PCTheme.accent.opacity(0.16))
                    .frame(width: 40, height: 40)
                    .overlay(
                        Text(String(account.username.prefix(1)).uppercased())
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(PCTheme.accent)
                    )
                VStack(alignment: .leading, spacing: 3) {
                    Text(account.username)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                    Text("离线账号 · \(account.shortUUID)")
                        .font(.caption2)
                        .foregroundColor(PCTheme.textSecondary)
                }
                Spacer()
                if store.currentAccount?.id == account.id {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(PCTheme.accent)
                }
            }
            .card(padding: 12)
        }
        .buttonStyle(PlainButtonStyle())
        .contextMenu {
            Button {
                store.removeAccount(account)
            } label: {
                Label("删除账号", systemImage: "trash")
            }
        }
    }

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("关于账号").font(.subheadline.weight(.semibold)).foregroundColor(.white)
            Text("这个版本只做离线账号：用户名 + 本地生成的 UUID，够单人开世界和进离线服务器。微软正版登录需要你自己在 Azure 注册一个客户端 ID，属于下一步的事。")
                .font(.caption)
                .foregroundColor(PCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }

    private var addSheet: some View {
        NavigationView {
            ZStack {
                PCTheme.background.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 14) {
                    Text("用户名").font(.caption).foregroundColor(PCTheme.textSecondary)
                    TextField("例如 Steve", text: $newName)
                        .textFieldStyle(PlainTextFieldStyle())
                        .padding(10)
                        .background(PCTheme.surfaceRaised)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text("UUID 由本机随机生成，不联网。")
                        .font(.caption2)
                        .foregroundColor(PCTheme.textSecondary)
                    Spacer()
                }
                .padding(18)
            }
            .navigationTitle("添加离线账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showAdd = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.addOfflineAccount(newName)
                        newName = ""
                        showAdd = false
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

// MARK: - 运行时

struct RuntimeView: View {
    @EnvironmentObject var store: LauncherStore

    var body: some View {
        NavigationView {
            ZStack {
                PCTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        header
                        ForEach(store.runtimes) { runtime in
                            runtimeRow(runtime)
                        }
                        if store.runtimes.isEmpty {
                            emptyCard
                        }
                        layoutCard
                    }
                    .padding(18)
                }
            }
            .navigationTitle("运行时")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { store.refreshRuntimes() }) {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(PCTheme.accent)
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Java 运行时").font(.title3.weight(.bold)).foregroundColor(.white)
            Text("启动器负责版本、依赖、类路径和参数；真正跑字节码要一份 iOS 版 libjvm。把运行时包放进来，PocketCraft 会通过 dlopen + JNI_CreateJavaVM 加载它。")
                .font(.caption)
                .foregroundColor(PCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }

    private func runtimeRow(_ runtime: RuntimeBundle) -> some View {
        Button(action: { store.selectRuntime(runtime) }) {
            HStack(spacing: 12) {
                Image(systemName: runtime.isUsable ? "cpu.fill" : "cpu")
                    .foregroundColor(runtime.isUsable ? PCTheme.accent : PCTheme.warning)
                VStack(alignment: .leading, spacing: 3) {
                    Text(runtime.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                    Text(runtime.isUsable ? "已找到 lib/server/libjvm.dylib" : "缺少 lib/server/libjvm.dylib")
                        .font(.caption2)
                        .foregroundColor(PCTheme.textSecondary)
                }
                Spacer()
                if store.activeRuntime?.id == runtime.id {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(PCTheme.accent)
                }
            }
            .card(padding: 12)
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "tray").foregroundColor(PCTheme.warning)
                Text("还没有运行时").font(.subheadline.weight(.semibold)).foregroundColor(.white)
            }
            Text("这种情况下点启动会明确报错「没有可用的 Java 运行时」，不会假装在跑。")
                .font(.caption)
                .foregroundColor(PCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }

    private var layoutCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("放置位置").font(.subheadline.weight(.semibold)).foregroundColor(.white)
            Text("App 支持文件共享，用「文件」App 进入 我的 iPhone → PocketCraft → PocketCraft → runtimes → <运行时名> → lib/server/libjvm.dylib。放好回到这一页点右上角刷新。")
                .font(.caption)
                .foregroundColor(PCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }
}

// MARK: - 设置

struct SettingsView: View {
    @EnvironmentObject var store: LauncherStore
    @State private var showClearConfirm = false

    var body: some View {
        NavigationView {
            ZStack {
                PCTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        memoryCard
                        resolutionCard
                        manifestCard
                        dataCard
                        aboutCard
                    }
                    .padding(18)
                }
            }
            .navigationTitle("设置")
            .alert(isPresented: $showClearConfirm) {
                Alert(
                    title: Text("清理缓存？"),
                    message: Text("会删除已下载的依赖库与资源，实例需要重新安装。"),
                    primaryButton: .destructive(Text("清理")) { store.clearCache() },
                    secondaryButton: .cancel(Text("取消"))
                )
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var memoryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("默认内存").font(.subheadline.weight(.semibold)).foregroundColor(.white)
                Spacer()
                Text("\(store.settings.defaultMemoryMB) MB").font(.caption).foregroundColor(PCTheme.accent)
            }
            Stepper("", value: Binding(
                get: { store.settings.defaultMemoryMB },
                set: { store.settings.defaultMemoryMB = $0; store.save() }
            ), in: 1024...8192, step: 512)
            .labelsHidden()
            Text("新建实例时的初始值。")
                .font(.caption2)
                .foregroundColor(PCTheme.textSecondary)
        }
        .card()
    }

    private var resolutionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("窗口分辨率").font(.subheadline.weight(.semibold)).foregroundColor(.white)
            HStack(spacing: 12) {
                stepperField("宽", value: Binding(
                    get: { store.settings.resolutionWidth },
                    set: { store.settings.resolutionWidth = $0; store.save() }
                ))
                stepperField("高", value: Binding(
                    get: { store.settings.resolutionHeight },
                    set: { store.settings.resolutionHeight = $0; store.save() }
                ))
            }
        }
        .card()
    }

    private func stepperField(_ title: String, value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2).foregroundColor(PCTheme.textSecondary)
            Stepper("\(value.wrappedValue)", value: value, in: 320...2732, step: 160)
                .font(.caption)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PCTheme.surfaceRaised)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var manifestCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("版本清单").font(.subheadline.weight(.semibold)).foregroundColor(.white)
            Text(store.manifest == nil ? "尚未获取" : "已缓存 \(store.manifest?.versions.count ?? 0) 个版本")
                .font(.caption)
                .foregroundColor(PCTheme.textSecondary)
            Button(action: { Task { await store.refreshManifest() } }) {
                Text("立即刷新")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(PCTheme.accent)
                    .clipShape(Capsule())
            }
        }
        .card()
    }

    private var dataCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("数据").font(.subheadline.weight(.semibold)).foregroundColor(.white)
            Text("根目录：Documents/PocketCraft")
                .font(.caption)
                .foregroundColor(PCTheme.textSecondary)
            Button(action: { showClearConfirm = true }) {
                Text("清理依赖与资源缓存")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(PCTheme.danger)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(PCTheme.danger.opacity(0.12))
                    .clipShape(Capsule())
            }
        }
        .card()
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("关于").font(.subheadline.weight(.semibold)).foregroundColor(.white)
            Text("PocketCraft 1.0.0 · SwiftUI 从零实现")
                .font(.caption)
                .foregroundColor(PCTheme.textSecondary)
            Text("不是任何现有启动器的改版，也没有复用别人的 yml。")
                .font(.caption2)
                .foregroundColor(PCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }
}
