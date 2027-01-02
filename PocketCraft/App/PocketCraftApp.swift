import SwiftUI
import UIKit

@main
struct PocketCraftApp: App {
    @StateObject private var store = LauncherStore()

    init() {
        PocketCraftApp.configureAppearance()
        BundledRuntime.installIfNeeded()
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(PCTheme.accent)
                .onAppear { store.bootstrap() }
        }
    }

    static func configureAppearance() {
        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = UIColor(PCTheme.background)
        tab.shadowColor = .clear
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab

        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = UIColor(PCTheme.background)
        nav.shadowColor = .clear
        nav.titleTextAttributes = [.foregroundColor: UIColor.white]
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor.white]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
    }
}

/// 包内自带 Java 8 / 17 / 21 / 25 四套运行时（构建时从 PojavLauncher 系的分支取 java_runtimes）。
/// 用符号链接把 Documents/PocketCraft/runtimes 指到包内，避免再复制 400+ MB；链接建不起来时退回复制。
enum BundledRuntime {
    static func installIfNeeded() {
        let manager = FileManager.default
        guard let documents = manager.urls(for: .documentDirectory, in: .userDomainMask).first,
              let resources = Bundle.main.resourceURL else { return }

        let candidates = ["java_runtimes", "PocketCraftRuntime/java_runtimes"]
            .map { resources.appendingPathComponent($0, isDirectory: true) }
        guard let source = candidates.first(where: { manager.fileExists(atPath: $0.path) }) else { return }

        let runtimeRoot = documents
            .appendingPathComponent("PocketCraft", isDirectory: true)
            .appendingPathComponent("runtimes", isDirectory: true)
        try? manager.createDirectory(at: runtimeRoot, withIntermediateDirectories: true, attributes: nil)

        guard let entries = try? manager.contentsOfDirectory(
            at: source,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return }

        for entry in entries {
            let destination = runtimeRoot.appendingPathComponent(entry.lastPathComponent, isDirectory: true)

            if let target = try? manager.destinationOfSymbolicLink(atPath: destination.path) {
                if target == entry.path { continue }
                try? manager.removeItem(at: destination)
            } else if manager.fileExists(atPath: destination.path) {
                continue
            }

            do {
                try manager.createSymbolicLink(at: destination, withDestinationURL: entry)
            } catch {
                try? manager.copyItem(at: entry, to: destination)
            }
        }
    }
}

enum PCTheme {
    static let background = Color(red: 0.05, green: 0.06, blue: 0.08)
    static let surface = Color(red: 0.10, green: 0.11, blue: 0.15)
    static let surfaceRaised = Color(red: 0.14, green: 0.16, blue: 0.21)
    static let stroke = Color.white.opacity(0.08)
    static let accent = Color(red: 0.36, green: 0.80, blue: 0.42)
    static let accentDark = Color(red: 0.18, green: 0.44, blue: 0.24)
    static let warning = Color(red: 0.98, green: 0.75, blue: 0.30)
    static let danger = Color(red: 0.93, green: 0.33, blue: 0.32)
    static let textSecondary = Color.white.opacity(0.55)
    static let mono = Font.system(size: 11, design: .monospaced)
}

struct CardBackground: ViewModifier {
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PCTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(PCTheme.stroke, lineWidth: 1)
            )
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View {
        modifier(CardBackground(padding: padding))
    }
}

struct RootTabView: View {
    var body: some View {
        TabView {
            LibraryView()
                .tabItem { Label("实例", systemImage: "square.grid.2x2.fill") }
            DownloadView()
                .tabItem { Label("下载", systemImage: "arrow.down.circle.fill") }
            MultiplayerView()
                .tabItem { Label("联机", systemImage: "antenna.radiowaves.left.and.right") }
            AccountsView()
                .tabItem { Label("账号", systemImage: "person.crop.circle.fill") }
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape.fill") }
        }
    }
}
