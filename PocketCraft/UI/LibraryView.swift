import SwiftUI

struct LibraryView: View {
    @EnvironmentObject var store: LauncherStore
    @State private var showNewInstance = false

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { store.alertMessage != nil },
            set: { if !$0 { store.alertMessage = nil } }
        )
    }

    var body: some View {
        NavigationView {
            ZStack {
                PCTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        summary
                        if store.instances.isEmpty {
                            emptyState
                        } else {
                            Text("我的实例")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(PCTheme.textSecondary)
                            ForEach(store.instances) { instance in
                                NavigationLink(destination: InstanceDetailView(instanceID: instance.id)) {
                                    InstanceCard(instance: instance)
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("PocketCraft")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { showNewInstance = true }) {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(PCTheme.accent)
                    }
                }
            }
            .sheet(isPresented: $showNewInstance) {
                NewInstanceView().environmentObject(store)
            }
            .alert(isPresented: alertBinding) {
                Alert(
                    title: Text("提示"),
                    message: Text(store.alertMessage ?? ""),
                    dismissButton: .default(Text("知道了"))
                )
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("从零写的 SwiftUI 启动器")
                .font(.title3.weight(.bold))
                .foregroundColor(.white)
            Text("版本清单、依赖下载、classpath 与启动参数都在设备上算好；Java 运行时按需接入。")
                .font(.footnote)
                .foregroundColor(PCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                chip("\(store.instances.count) 个实例", icon: "square.stack.3d.up")
                chip(store.currentAccount?.username ?? "无账号", icon: "person.fill")
                chip(store.activeRuntime?.name ?? "无运行时", icon: "cpu")
            }
        }
        .card(padding: 18)
    }

    private func chip(_ text: String, icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10, weight: .semibold))
            Text(text).font(.system(size: 11, weight: .medium)).lineLimit(1)
        }
        .foregroundColor(PCTheme.accent)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(PCTheme.accent.opacity(0.12))
        .clipShape(Capsule())
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 34, weight: .light))
                .foregroundColor(PCTheme.accent.opacity(0.8))
            Text("还没有实例")
                .font(.headline)
                .foregroundColor(.white)
            Text("点右上角的 + 选一个版本，PocketCraft 会把客户端、依赖库和资源文件都下到本机。")
                .font(.footnote)
                .foregroundColor(PCTheme.textSecondary)
                .multilineTextAlignment(.center)
            Button(action: { showNewInstance = true }) {
                Text("新建实例")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(PCTheme.accent)
                    .clipShape(Capsule())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .card()
    }
}

struct InstanceCard: View {
    @EnvironmentObject var store: LauncherStore
    let instance: GameInstance

    private var phase: InstancePhase { store.phase(for: instance.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(
                        colors: [PCTheme.accent.opacity(0.9), PCTheme.accentDark],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                    .frame(width: 46, height: 46)
                    .overlay(
                        Text(String(instance.versionID.prefix(2)))
                            .font(.system(size: 15, weight: .heavy, design: .rounded))
                            .foregroundColor(.black.opacity(0.7))
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text(instance.name)
                        .font(.headline)
                        .foregroundColor(.white)
                    Text(instance.versionLabel)
                        .font(.caption)
                        .foregroundColor(PCTheme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                statusBadge
            }

            if case let .working(text, value) = phase {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: min(max(value, 0), 1))
                        .progressViewStyle(LinearProgressViewStyle(tint: PCTheme.accent))
                    Text(text)
                        .font(.system(size: 10))
                        .foregroundColor(PCTheme.textSecondary)
                        .lineLimit(1)
                }
            }

            HStack(spacing: 14) {
                Label("\(instance.memoryMB) MB", systemImage: "memorychip")
                Label(instance.loader.title, systemImage: "shippingbox")
                Spacer()
                Text(instance.installedAt == nil ? "未安装" : "已就绪")
                    .foregroundColor(instance.installedAt == nil ? PCTheme.warning : PCTheme.accent)
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundColor(PCTheme.textSecondary)
        }
        .card()
    }

    private var statusBadge: some View {
        Text(phase.shortLabel)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(badgeColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(badgeColor.opacity(0.14))
            .clipShape(Capsule())
    }

    private var badgeColor: Color {
        if phase.isFailure { return PCTheme.danger }
        if phase.isBusy { return PCTheme.warning }
        return instance.installedAt == nil ? PCTheme.textSecondary : PCTheme.accent
    }
}
