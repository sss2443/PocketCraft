import SwiftUI

struct MultiplayerView: View {
    @EnvironmentObject var store: LauncherStore
    @StateObject private var tunnel = TunnelManager()

    var body: some View {
        NavigationView {
            ZStack {
                PCTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        statusCard
                        configCard
                        actionRow
                        guideCard
                        logCard
                    }
                    .padding(18)
                }
            }
            .navigationTitle("联机")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") { tunnel.save() }
                        .foregroundColor(PCTheme.accent)
                }
            }
            .onAppear { tunnel.configure(paths: store.paths) }
            .onDisappear { tunnel.save() }
            .alert(isPresented: Binding(
                get: { tunnel.alert != nil },
                set: { if !$0 { tunnel.alert = nil } }
            )) {
                Alert(title: Text("提示"), message: Text(tunnel.alert ?? ""), dismissButton: .default(Text("知道了")))
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("EasyTier")
                    .font(.title3.weight(.bold))
                    .foregroundColor(.white)
                Spacer()
                Text(tunnel.state.label)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(statusColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(statusColor.opacity(0.14))
                    .clipShape(Capsule())
            }
            HStack(spacing: 10) {
                Image(systemName: tunnel.coreInstalled ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .foregroundColor(tunnel.coreInstalled ? PCTheme.accent : PCTheme.warning)
                Text(tunnel.coreInstalled ? "已找到 easytier 核心" : "没有 easytier 核心 dylib")
                    .font(.caption)
                    .foregroundColor(.white)
                Spacer()
            }
            Text("虚拟 IP \(tunnel.settings.virtualIPv4) · 进游戏连 \(tunnel.joinAddress)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(PCTheme.textSecondary)
        }
        .card(padding: 16)
    }

    private var statusColor: Color {
        switch tunnel.state {
        case .running: return PCTheme.accent
        case .failed: return PCTheme.danger
        case .starting: return PCTheme.warning
        case .stopped: return PCTheme.textSecondary
        }
    }

    private var configCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            field("网络名", placeholder: "pocketcraft", text: $tunnel.settings.networkName, secret: false)
            field("网络密码", placeholder: "留空则不设密码", text: $tunnel.settings.secret, secret: true)
            field("对端节点", placeholder: "tcp://你的服务器:11010", text: $tunnel.settings.peer, secret: false)
            field("虚拟 IP", placeholder: "10.144.0.1", text: $tunnel.settings.virtualIPv4, secret: false)

            Toggle(isOn: $tunnel.settings.useExitNode) {
                Text("允许作为出口节点")
                    .font(.caption)
                    .foregroundColor(.white)
            }
            .toggleStyle(SwitchToggleStyle(tint: PCTheme.accent))

            Text("两台设备填同一个网络名和密码才会进同一个虚拟局域网。对端节点不填就只能靠已有的公共中继，能不能通取决于你的网络环境。")
                .font(.caption2)
                .foregroundColor(PCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }

    private func field(_ title: String, placeholder: String, text: Binding<String>, secret: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption2).foregroundColor(PCTheme.textSecondary)
            Group {
                if secret {
                    SecureField(placeholder, text: text)
                } else {
                    TextField(placeholder, text: text)
                }
            }
            .textFieldStyle(PlainTextFieldStyle())
            .padding(9)
            .background(PCTheme.surfaceRaised)
            .foregroundColor(.white)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .disableAutocorrection(true)
            .autocapitalization(.none)
        }
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            Button(action: {
                tunnel.save()
                tunnel.start()
            }) {
                Text(tunnel.state.isRunning || tunnel.state.isBusy ? tunnel.state.label : "启动联机")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(PCTheme.accent)
                    .foregroundColor(.black)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
            .disabled(tunnel.state.isRunning || tunnel.state.isBusy)

            Button(action: { tunnel.stop() }) {
                Text("停止")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 90)
                    .padding(.vertical, 13)
                    .background(PCTheme.surfaceRaised)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
            .disabled(!tunnel.state.isRunning)
        }
    }

    private var guideCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("为什么还要一个 dylib").font(.subheadline.weight(.semibold)).foregroundColor(.white)
            Text("easytier 官方没有 iOS 二进制。PocketCraft 不猜第三方符号名，只认一套自己的 C ABI：")
                .font(.caption)
                .foregroundColor(PCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("int32_t pocketcraft_tunnel_start(const char *json);\nvoid    pocketcraft_tunnel_stop(void);\nconst char *pocketcraft_tunnel_version(void);")
                .font(PCTheme.mono)
                .foregroundColor(PCTheme.accent)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(PCTheme.surfaceRaised)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text("把 easytier-core 用这层包一下，编译到 aarch64-apple-ios，产出的 dylib 改名 libeasytier.dylib 放到：")
                .font(.caption2)
                .foregroundColor(PCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Documents/PocketCraft/runtimes/easytier/libeasytier.dylib")
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.white)
                .lineLimit(2)
        }
        .card()
    }

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("联机日志").font(.subheadline.weight(.semibold)).foregroundColor(.white)
            if tunnel.log.isEmpty {
                Text("还没有日志").font(.caption2).foregroundColor(PCTheme.textSecondary)
            } else {
                ForEach(Array(tunnel.log.suffix(10).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(PCTheme.mono)
                        .foregroundColor(PCTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .card()
    }
}
