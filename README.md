# PocketCraft

从零手写的 iOS Minecraft 启动器，纯 SwiftUI 界面，不基于任何现成启动器代码，也不靠改别人的 project.yml 套壳。

未签名 IPA 由 GitHub Actions 的 `macos-15-intel` runner 构出，推送到 Releases。

## 现状

| 模块 | 实现 |
| --- | --- |
| 界面 | SwiftUI，五个页签：实例 / 下载 / 联机 / 账号 / 设置 |
| 实例 | 版本 JSON 拉取、libraries / assets 下载、加载器选择、日志面板 |
| Java 运行时 | 包内自带 **8 / 17 / 21 / 25** 四套，首次启动以符号链接挂到 Documents |
| 下载页 | Modrinth + **CurseForge** 双目录，光影 / 资源包 / 模组 / 数据包 / **地图** |
| 地图 | CurseForge 在线目录（classId 17）＋ zip 直链导入，均落到 `saves/` |
| 联机 | EasyTier 自定义 ABI 接入页（配置、启停、日志） |
| 图标 | `Tools/make_icon.py` 按 16×16 像素图案直接写 PNG |

图形层（表面上渲染）尚未接入：能识别运行时、能拉资源，但看不到游戏画面。这一点不粉饰。

## Java 运行时

| 名字 | libjvm.dylib | lib/modules |
| --- | --- | --- |
| `java-8-openjdk` | 11.5 MB | —（`lib/rt.jar`）|
| `java-17-openjdk` | 16.8 MB | 81.9 MB |
| `java-21-openjdk` | 18.1 MB | 98.3 MB |
| `java-25-openjdk` | 19.2 MB | 96.6 MB |

四套均来自 PojavLauncher 系（Amethyst 分支）的 iOS 构建产物，构建时从 `thenullastris/Zenith-Launcher` v1.0.3 的 IPA 里拷 `Payload/AngelAuraAmethyst.app/java_runtimes/*`，每套都断言 `lib/server/libjvm.dylib` 存在才算过。

包内路径：`PocketCraft.app/java_runtimes/java-*-openjdk/`。首次启动时 `BundledRuntime.installIfNeeded()` 把 `Documents/PocketCraft/runtimes/<名字>` 建成指向包内的符号链接，不复制 440 MB；建链失败才退回 `copyItem`。

## 下载页：双目录

### Modrinth（免密钥）

`https://api.modrinth.com/v2/search`（facets `[["project_type:<type>"]]`）、`https://api.modrinth.com/v2/project/<id>/version`。

类型：`shader` / `resourcepack` / `mod` / `datapack`。Modrinth 没有地图分类（`project_type:world` 恒为 0），所以这里不出地图项。

### CurseForge（要 API Key）

`https://api.curseforge.com/v1`，Minecraft `gameId=432`：

| 项目 | classId |
| --- | --- |
| 模组 | 6 |
| 资源包 | 12 |
| **地图（世界）** | **17** |
| 光影 | 6552 |
| 数据包 | 6945 |

- 搜索：`/v1/mods/search?gameId=432&classId=<id>&sortField=6&sortOrder=desc&pageSize=20&index=<n>`，可选 `searchFilter`、`gameVersion`
- 文件：`/v1/mods/<modId>/files?pageSize=50&gameVersion=<v>&modLoaderType=<4 Fabric>`
- 直链：文件 `downloadUrl` 为空（作者关了第三方分发）时再请求 `/v1/mods/<modId>/files/<fileId>/download-url`

API Key 获取：登录 console.curseforge.com → **API Keys** → Create API Key。填在下载页的「CurseForge API Key」卡片里，存在本机 `Documents/PocketCraft/store.json`，**不进仓库、不硬编码**。旧的 `api.curse.tools` 代理已被 Cloudflare 拦（403 HTML 挑战），不可用。

### 地图 / 存档的落地方式

- CurseForge 地图：下载 zip → `ZipArchive` 保留目录结构解包 → `WorldInstaller` 认根部 `level.dat` 或唯一一层文件夹 → `instances/<id>/saves/<名字>/`，重名自动 `-2`
- zip 直链：同一条链路，不需要 Key，填 `https://…/map.zip` 即可

## 联机（EasyTier）

官方没有 iOS 二进制，所以定了一套最小 C ABI，把 `libeasytier.dylib` 放进 `Documents/PocketCraft/runtimes/easytier/`：

```c
int  pocketcraft_tunnel_start(const char *config_json);
void pocketcraft_tunnel_stop(void);
const char *pocketcraft_tunnel_version(void);
```

UI 在「联机」页：网络名、节点、虚拟 IP、启停、日志、ABI 说明。

## 构建

```bash
python3 Tools/make_icon.py PocketCraft/Assets.xcassets/AppIcon.appiconset/icon-1024.png
xcodegen generate
xcodebuild -project PocketCraft.xcodeproj -scheme PocketCraft -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' archive \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
```

CI（`.github/workflows/build.yml`）在 push 到 `main` 时自动跑：抽图标 → 取四套运行时 → xcodegen → 归档 → 打包 `Payload/PocketCraft.ipa` → 发 Release（tag `v1.4.<run_number>`）。

## 安装

未签名 IPA，iOS 15+，arm64。用你惯用的自签工具（SideStore / AltStore / TrollStore）装，装前先确认证书与 Bundle ID `com.pocketcraft.launcher` 对得上。

## 版本说明

`v1.4.x` 起带 CurseForge 目录与地图下载；前面的 `v1.3.x` 只有 Modrinth 四类和 zip 直链。买哪种就装哪个，版本号看 IPA 里的 `CFBundleShortVersionString`（1.4.0）。
