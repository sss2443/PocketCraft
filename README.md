# PocketCraft

一个**从零写**的 iOS Minecraft 启动器：SwiftUI 界面 + 自己实现的版本解析 / 依赖下载 / classpath 与启动参数拼装，通过 GitHub Actions 的 macOS runner 打包成未签名 IPA。

不基于任何现有启动器，也没有复用别人的 `project.yml` / workflow —— 整个工程结构、UI 和核心逻辑都是独立实现。

## 现在能做什么

| 模块 | 状态 |
| --- | --- |
| SwiftUI 界面（实例库 / 详情 / 新建 / 账号 / 运行时 / 设置 / 控制台） | 完成 |
| Mojang `version_manifest_v2` 拉取与缓存 | 完成 |
| 版本 JSON 解析（`arguments` 与老版 `minecraftArguments` 都支持） | 完成 |
| Fabric 加载器配置合并（`inheritsFrom` 继承） | 完成 |
| 依赖库 / natives / 资源索引与资源对象下载，SHA-1 校验，4 线程并发 | 完成 |
| natives jar 解包（自带极简 zip 解压，基于 Compression 框架） | 完成 |
| classpath、JVM 参数、游戏参数拼装（含 `${...}` 占位符替换） | 完成 |
| 运行时桥（`dlopen` + `JNI_CreateJavaVM`） | 实验性，见下 |
| 图形层（EGL / Metal 表面绑定、输入） | 未实现 |

## 关于「能不能真的进游戏」

启动器该算的东西都算完了：装好之后控制台会打印版本、主类、classpath 数量、JVM 与游戏参数条数，都是真数据。

但 Java 版 Minecraft 在 iOS 上要跑，还需要一段不属于启动器的东西：**iOS 版 libjvm 运行时**，以及把 EGL/Metal 表面绑给 LWJGL 的图形层。这一段是移植工程，不是几行 Swift 能糊出来的。

所以当前行为是：

- 没有放运行时包 → 点启动会明确报错「没有可用的 Java 运行时」，不会假装在加载。
- 放了运行时包（`runtimes/<名字>/lib/server/libjvm.dylib`）→ 会真的 `dlopen` 并 `JNI_CreateJavaVM`，日志里能看到 VM 启动，但画面不会出来。

## 安装

1. 到 Releases 下载 `PocketCraft.ipa`。
2. 用 SideStore / AltStore / Sideloadly 自签安装（未签名 IPA，需要你自己的证书）。
3. 要求 iOS 15+，ARM64 设备。iPad 支持四方向，iPhone 只给横屏。

## 自己编译

推一个 commit 到 `main`，或者手动 `workflow_dispatch`。workflow 做这些事：

```
brew install xcodegen
xcodegen generate
xcodebuild -target PocketCraft -configuration Release -sdk iphoneos \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
cp -R build/Release/PocketCraft.app Payload/
zip -qry PocketCraft.ipa Payload
```

构建成功会发一个 release 挂上 IPA；失败会把 `xcodebuild` 日志推到 `ci-logs` 分支，方便查原因。

## 目录结构

```
PocketCraft/
  App/        PocketCraftApp.swift   入口 + 主题 + Tab
  Core/       Models / Net / Version / Launch / Store
  UI/         各页面
project.yml   XcodeGen 工程描述
```

设备上的数据都在 `Documents/PocketCraft/`：

```
store.json          实例与账号
versions/<id>/      版本 JSON、客户端 jar、natives
libraries/          Maven 依赖与 natives 缓存
assets/             indexes + objects
instances/<uuid>/   每个实例的存档目录
runtimes/<名字>/    Java 运行时包
```

## 下一步

1. 图形层：把 `CAMetalLayer` 交给 LWJGL 的 `GLFW` 移植版，处理触摸映射。
2. 微软正版登录（设备码流程 + Xbox Live → XSTS → Minecraft 链）。
3. 实例图标、光影/模组目录管理。

MIT License.
