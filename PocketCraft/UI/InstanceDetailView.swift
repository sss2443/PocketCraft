import SwiftUI

struct InstanceDetailView: View {
    let instanceID: UUID

    @EnvironmentObject var store: LauncherStore
    @State private var showConsole = false
    @State private var confirmDelete = false

    private var instance: GameInstance? {
        store.instances.first(where: { $0.id == instanceID })
    }

    private var phase: InstancePhase { store.phase(for: instanceID) }

    var body: some View {
        ZStack {
            PCTheme.background.ignoresSafeArea()
            if let instance = instance {
                ScrollView {
                    VStack(spacing: 16) {
                        hero(instance)
                        meta(instance)
                        if case let .failed(message) = phase {
                            failureCard(message)
                        }
                        actions(instance)
                        consoleEntry
                    }
                    .padding(18)
                }
            } else {
                Text("实例已删除")
                    .foregroundColor(PCTheme.textSecondary)
            }
        }
        .navigationTitle(instance?.name ?? "实例")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showConsole) {
            ConsoleView(log: store.log).environmentObject(store)
        }
        .alert(isPresented: $confirmDelete) {
            Alert(
                title: Text("删除实例？"),
                message: Text("只删掉这个实例的存档目录，客户端与资源文件保留在缓存里。"),
                primaryButton: .destructive(Text("删除")) {
                    if let instance = instance { store.delete(instance) }
                },
                secondaryButton: .cancel(Text("取消"))
            )
        }
    }

    private func hero(_ instance: GameInstance) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(instance.name)
                        .font(.title2.weight(.bold))
                        .foregroundColor(.white)
                    Text(instance.versionLabel)
                        .font(.subheadline)
                        .foregroundColor(PCTheme.textSecondary)
                }
                Spacer()
                Text(phase.shortLabel)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(phase.isFailure ? PCTheme.danger : PCTheme.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background((phase.isFailure ? PCTheme.danger : PCTheme.accent).opacity(0.14))
                    .clipShape(Capsule())
            }

            if case let .working(text, value) = phase {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: min(max(value, 0), 1))
                        .progressViewStyle(LinearProgressViewStyle(tint: PCTheme.accent))
                    HStack {
                        Text(text).font(.caption2).foregroundColor(PCTheme.textSecondary)
                        Spacer()
                        Text("\(Int(value * 100))%").font(.caption2).foregroundColor(PCTheme.textSecondary)
                    }
                }
            }
        }
        .card(padding: 18)
    }

    private func meta(_ instance: GameInstance) -> some View {
        VStack(spacing: 0) {
            row("游戏版本", instance.versionID)
            divider
            row("加载器", instance.loaderVersion.map { "\(instance.loader.title) \($0)" } ?? instance.loader.title)
            divider
            row("内存", "\(instance.memoryMB) MB")
            divider
            row("账号", store.currentAccount.map { "\($0.username)（离线）" } ?? "未选择")
            divider
            row("运行时", store.activeRuntime?.name ?? "未放置")
            divider
            row("目录大小", directorySize(instance))
        }
        .card(padding: 4)
    }

    private var divider: some View {
        Rectangle()
            .fill(PCTheme.stroke)
            .frame(height: 1)
            .padding(.leading, 14)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
                .foregroundColor(PCTheme.textSecondary)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundColor(.white)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func failureCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(PCTheme.danger)
            VStack(alignment: .leading, spacing: 4) {
                Text("启动没有完成")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Text(message)
                    .font(.caption)
                    .foregroundColor(PCTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .card()
    }

    private func actions(_ instance: GameInstance) -> some View {
        VStack(spacing: 10) {
            Button(action: { store.launch(instance) }) {
                HStack {
                    Image(systemName: "play.fill")
                    Text(phase.isBusy ? phase.shortLabel : "启动")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(PCTheme.accent)
                .foregroundColor(.black)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .disabled(phase.isBusy)

            HStack(spacing: 10) {
                Button(action: { store.install(instance) }) {
                    Text(instance.installedAt == nil ? "安装" : "重新安装")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(PCTheme.surfaceRaised)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .disabled(phase.isBusy)

                Button(action: { showConsole = true }) {
                    Text("控制台")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(PCTheme.surfaceRaised)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            Button(action: { confirmDelete = true }) {
                Text("删除实例")
                    .font(.subheadline)
                    .foregroundColor(PCTheme.danger)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
        }
    }

    private var consoleEntry: some View {
        Button(action: { showConsole = true }) {
            HStack {
                Image(systemName: "terminal")
                Text("查看启动日志")
                Spacer()
                Text("\(store.log.lines.count) 行")
                    .foregroundColor(PCTheme.textSecondary)
            }
            .font(.footnote)
            .foregroundColor(.white)
            .card(padding: 12)
        }
    }

    private func directorySize(_ instance: GameInstance) -> String {
        let url = store.paths.instanceDirectory(instance)
        let manager = FileManager.default
        guard let enumerator = manager.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else {
            return "0 MB"
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
        let megabytes = Double(total) / 1_048_576.0
        return String(format: "%.1f MB", megabytes)
    }
}

struct ConsoleView: View {
    @ObservedObject var log: LogBus
    @EnvironmentObject var store: LauncherStore
    @Environment(\.presentationMode) private var presentationMode
    @State private var autoScroll = true

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    var body: some View {
        NavigationView {
            ZStack {
                Color.black.ignoresSafeArea()
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 3) {
                            ForEach(log.lines) { line in
                                Text("[\(Self.formatter.string(from: line.time))] \(line.text)")
                                    .font(PCTheme.mono)
                                    .foregroundColor(PCTheme.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(line.id)
                            }
                        }
                        .padding(12)
                    }
                    .onChange(of: log.lines.count) { _ in
                        guard autoScroll, let last = log.lines.last else { return }
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }
            .navigationTitle("控制台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { presentationMode.wrappedValue.dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { log.clear() }) {
                        Image(systemName: "trash")
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}
