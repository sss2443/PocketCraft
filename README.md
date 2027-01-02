# PocketCraft

一个**从零写**的 iOS Minecraft 启动器：SwiftUI 界面 + 自己实现的版本解析 / 依赖下载 / classpath 与启动参数拼装，GitHub Actions 的 macOS runner 直接把未签名 IPA 扔到 Releases。

不基于任何现有启动器，也没有复用别人的 `project.yml` / workflow。iOS 15+ / arm64。

## 这一版（1.1）做了什么

- **内置 Java 17 运行时**：构建时从 PojavLauncher iOS 2.2 的 `java_runtimes/java-17-openjdk` 取一份，整个目录打进 App（ipa 从 413 KB 涨到 36 MB）。首次启动自动释放到 `Documents/PocketCraft/runtimes/`，不需要再手动拷 libjvm。
- **下载页**：接 Modrinth 公开接口，按光影 / 资源包 / 模组浏览，按目标实例的版本与加载器筛，下载后直落 `instances/<id>/shaderpacks|resourcepacks|mods`，已装的标“已安装”。
- **联机页（EasyTier）**：网络名 / 密码 / 对端节点 / 虚拟 IP 可改，启停与日志都在。核心通过 `dlopen` 加载，ABI 见下。
- **图标**：`Tools/make_icon.swift` 用 CoreGraphics 把 16x16 像素方块画成 1024 PNG，构建时渲染，没用生图模型。
- 版本库、安装、实例管理、控制台日志保持原样。

## 还差什么（不装样子）

### 图形层没接

libjvm 有了，点启动会真的 `dlopen` 运行时、真的去 `JNI_CreateJavaVM`，日志里能看到结果。但**看不到游戏画面**：Minecraft 要的 LWJGL/GLFW + EGL/Metal 表面绑定这层没有，主类也还没跑。

### EasyTier 需要一个 iOS 核心 dylib

easytier 官方不出 iOS 二进制。PocketCraft 不猜第三方符号名，只认这套 C ABI：

```c
int32_t pocketcraft_tunnel_start(const char *json_config);
void    pocketcraft_tunnel_stop(void);
const char *pocketcraft_tunnel_version(void);
```

`json_config`：

```json
{"network_name":"pocketcraft","network_secret":"","peer":"","ipv4":"10.144.0.1","exit_node":false}
```

把 easytier-core 用这层包一下、交叉编译到 aarch64-apple-ios，产物放 `Documents/PocketCraft/runtimes/easytier/libeasytier.dylib`，联机页就能启。两台设备同网络名同密码，进游戏连 `<虚拟IP>:25565`。

## 目录

```
Documents/PocketCraft/
├── store.json / tunnel.json
├── versions/<id>/           版本 JSON 与 client jar
├── libraries/  assets/      依赖库、natives、资源
├── instances/<uuid>/mods|resourcepacks|shaderpacks/
├── runtimes/java-17-openjdk/lib/server/libjvm.dylib   （首启从包内释放）
└── runtimes/easytier/libeasytier.dylib                （需自备）
```

## 构建

`.github/workflows/build.yml`（`runs-on: macos-15-intel`）：

1. 下载 PojavLauncher iOS 2.2 的 IPA，只抽 `java-17-openjdk` 到 `PocketCraftRuntime/java_runtimes/`
2. `swift Tools/make_icon.swift` 渲染 1024 图标
3. `brew install xcodegen` → `xcodegen generate`
4. `xcodebuild -sdk iphoneos ARCHS=arm64 CODE_SIGNING_ALLOWED=NO`
5. 打 `Payload/` 成 IPA → `v1.1.<run_number>`；失败时把 `build.log` 推到 `ci-logs` 分支

产物未签名，用 SideStore / AltStore / Sideloadly 自签后安装。

## Roadmap

- 图形层：Metal 表面绑定 + GL 桥，把主类跑起来
- 微软正版登录
- 下载页支持整合包整包安装
